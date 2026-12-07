import SwiftUI
import UniformTypeIdentifiers
import LifeOSCore

/// Здоровье: Apple Health (чтение), импорт экспорта «Здоровья» или CSV, ручной ввод. Mi Band 9 — через Mi Fitness → «Здоровье».
/// Без демо-данных: пустое остаётся «нет данных».
struct HealthView: View {
    @Environment(AppModel.self) private var model
    @State private var status = ""
    @State private var date = Date()
    @State private var manual: [HealthType: Double] = [:]
    @State private var picking = false
    @State private var importing = false
    @State private var importStatus = ""
    @State private var csv = ""

    static let manualTypes: [HealthType] = [.sleepHours, .steps, .exerciseMin, .hrAvg, .hrRest]
    static let tableTypes: [HealthType] = [.sleepHours, .steps, .exerciseMin, .hrRest]

    var days: [String] { (0..<14).map { Days.add(model.today, days: -$0) } }

    var body: some View {
        Form {
            appleHealthSection
            miBandSection
            tableSection
            manualSection
            importSection
            if !model.data.healthSyncs.isEmpty {
                Section("Последние загрузки") {
                    ForEach(Array(model.data.healthSyncs.suffix(5).reversed())) { s in
                        VStack(alignment: .leading, spacing: 2) {
                            Text("\(HealthSource.title(s.source)): дней \(s.days), значений \(s.values)" + (s.kept > 0 ? ", ручных сохранено \(s.kept)" : ""))
                                .font(Typo.caption)
                            Text(WhyPlanCard.time(s.at) + (s.note.isEmpty ? "" : " · " + s.note)).font(Typo.caption).foregroundStyle(Palette.text2)
                        }
                    }
                }.formRow()
            }
        }
        .formStyle()
        .navigationTitle("Здоровье")
        .fileImporter(isPresented: $picking, allowedContentTypes: [.zip, .xml, UTType(filenameExtension: "xml") ?? .xml]) { result in
            if case .success(let url) = result { readExport(url) }
        }
        .onChange(of: date) { _, _ in loadManual() }
        .onAppear { loadManual() }
    }

    // MARK: Секции

    var appleHealthSection: some View {
        Section {
            Toggle("Читать данные из Apple Health", isOn: Binding(get: { model.settings.healthKitEnabled }, set: { on in
                if on {
                    Task {
                        if let err = await HealthService.requestAccess() {
                            status = err + " Используйте импорт файла экспорта ниже."
                            model.updateSettings { $0.healthKitEnabled = false }
                        } else {
                            model.updateSettings { $0.healthKitEnabled = true }
                            status = "Доступ запрошен. Если данные не появились, проверьте: Здоровье → профиль → Приложения → LIFE OS."
                            await model.syncHealth()
                        }
                    }
                } else { model.updateSettings { $0.healthKitEnabled = false } }
            }))
            .accessibilityIdentifier("healthKitToggle")
            if model.settings.healthKitEnabled {
                Button("Обновить из Apple Health") { Task { await model.syncHealth(); status = "Обновлено." } }
            }
            if !status.isEmpty { Text(status).font(Typo.caption).foregroundStyle(Palette.text2) }
        } header: { Text("Apple Health") } footer: {
            Text("Только чтение: сон, шаги, пульс, пульс в покое, HRV, вес, тренировки. Читается при каждом открытии приложения. Значения, введённые вручную, не перезаписываются.")
        }
        .formRow()
    }

    var miBandSection: some View {
        Section {
            VStack(alignment: .leading, spacing: Space.xs) {
                Text("Браслет напрямую с iPhone-приложениями не связывается — данные идут через Mi Fitness:")
                Text("1. В Mi Fitness откройте профиль → подключённые/сторонние сервисы → Apple Health (название пункта зависит от версии) и включите передачу сна, шагов, пульса и тренировок.")
                Text("2. В «Здоровье» → профиль → Приложения → Mi Fitness разрешите запись.")
                Text("3. Здесь включите «Читать данные из Apple Health». Сон с браслета подхватится утром автоматически.")
                Text("Если Apple Health в этой сборке недоступен — раз в несколько дней делайте экспорт из «Здоровья» и загружайте файл ниже.")
                    .foregroundStyle(Palette.text2)
            }
            .font(Typo.caption)
            .fixedSize(horizontal: false, vertical: true)
        } header: { Text("Mi Band 9") }
        .formRow()
    }

    var tableSection: some View {
        Section {
            ForEach(days, id: \.self) { d in
                let ms = model.data.healthMetrics(for: d)
                let vals = Self.tableTypes.map { t in ms.first { $0.type == t.rawValue } }
                if vals.contains(where: { $0 != nil }) {
                    VStack(alignment: .leading, spacing: 2) {
                        HStack {
                            Text(d == model.today ? "Сегодня" : Days.short(d)).font(Typo.body.weight(.medium))
                            Spacer()
                            Text(Set(vals.compactMap { $0?.source }).map(HealthSource.title).sorted().joined(separator: ", "))
                                .font(Typo.caption).foregroundStyle(Palette.text2)
                        }
                        Text(zip(Self.tableTypes, vals).compactMap { t, m in m.map { "\(Self.short(t)) \(Fmt.compact($0.value))" } }.joined(separator: " · "))
                            .font(Typo.caption.monospacedDigit()).foregroundStyle(Palette.text)
                    }
                    .swipeActions {
                        Button("Удалить", role: .destructive) {
                            model.write { s in for m in ms { try s.deleteHealth(date: m.date, type: m.type) } }
                        }
                    }
                }
            }
            if !days.contains(where: { !model.data.healthMetrics(for: $0).isEmpty }) {
                Text("Данных за 14 дней нет.").foregroundStyle(Palette.text2)
            }
        } header: { Text("Последние 14 дней") }
        .formRow()
    }

    var manualSection: some View {
        Section {
            DatePicker("Дата", selection: $date, in: ...Date(), displayedComponents: .date).environment(\.locale, Days.ru)
            ForEach(Self.manualTypes, id: \.self) { t in
                HStack {
                    Text(t.title)
                    TextField("—", value: Binding(get: { manual[t] }, set: { manual[t] = $0 }), format: .number)
                        .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        .accessibilityIdentifier("manual-\(t.rawValue)")
                }
            }
            Button("Сохранить вручную") {
                let vals = manual.filter { $0.value >= 0 }
                guard !vals.isEmpty else { model.show("Введите хотя бы одно значение"); return }
                model.saveManualHealth(date: Days.string(date), values: vals)
            }
        } header: { Text("Ручной ввод") } footer: { Text("Ручное значение важнее данных из «Здоровья» и файлов.") }
        .formRow()
    }

    var importSection: some View {
        Section {
            Button {
                picking = true
            } label: { Label(importing ? "Читаю файл…" : "Загрузить экспорт «Здоровья» (export.zip)", systemImage: "square.and.arrow.down") }
                .disabled(importing)
            if !importStatus.isEmpty { Text(importStatus).font(Typo.caption).foregroundStyle(Palette.text2) }
            TextField("CSV: date,sleep,steps,workout,hr,resting_hr", text: $csv, axis: .vertical)
                .font(Typo.caption.monospaced()).lineLimit(3...8)
            Button("Загрузить CSV") { importCSV() }
                .disabled(csv.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        } header: { Text("Импорт") } footer: {
            Text("Экспорт: «Здоровье» → профиль → «Экспортировать все медданные» → сохранить в «Файлы». Берутся последние 60 дней. Файл читается на телефоне и никуда не отправляется.")
        }
        .formRow()
    }

    // MARK: Действия

    func loadManual() {
        let d = Days.string(date)
        manual = [:]
        for m in model.data.healthMetrics(for: d) where m.source == HealthSource.manual {
            if let t = HealthType(rawValue: m.type) { manual[t] = m.value }
        }
    }

    func readExport(_ url: URL) {
        importing = true
        importStatus = "Читаю файл…"
        let since = Days.add(model.today, days: -60)
        let name = url.lastPathComponent
        Task {
            do {
                let r = try await HealthExport.read(url, since: since) { _ in }
                importing = false
                guard !r.rows.isEmpty else {
                    importStatus = "В файле нет данных за последние 60 дней (записей: \(r.records))."
                    return
                }
                let src = r.sources.prefix(4).joined(separator: ", ")
                model.importHealth(r.rows, source: HealthSource.appleExport,
                                   note: "файл \(name), записей \(r.records)" + (src.isEmpty ? "" : ", источники: \(src)"),
                                   label: "Apple Health")
                importStatus = "Готово: дней \(r.rows.count)."
            } catch {
                importing = false
                importStatus = error.localizedDescription
            }
        }
    }

    func importCSV() {
        do {
            let rows = try HealthImport.parseText(csv).filter { $0.key <= model.today }
            guard !rows.isEmpty else { model.show("Не нашлось строк с датами"); return }
            model.importHealth(rows, source: HealthSource.csv, note: "вставлено строк: \(rows.count)", label: "CSV")
            csv = ""
        } catch {
            model.show(error.localizedDescription)
        }
    }

    static func short(_ t: HealthType) -> String {
        switch t {
        case .sleepHours: "сон"
        case .steps: "шаги"
        case .exerciseMin: "трен."
        case .hrRest: "пульс покоя"
        default: t.title
        }
    }
}
