import SwiftUI
import Charts
import LifeOSCore

/// Раздел «Сон»: прошлая ночь, фазы, тренды 7/30, список ночей, ручной ввод.
struct SleepView: View {
    @Environment(AppModel.self) private var model
    @Environment(SleepModel.self) private var sleep
    @State private var showManual = false
    @State private var selected: SleepNight?
    @State private var days = 7

    static let goal: TimeInterval = 8 * 3600

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                if let last = sleep.nights.first {
                    Button { selected = last } label: { LastNightCard(night: last, isLatest: last.id == sleep.todayId) }
                        .buttonStyle(.plain)
                    trends
                    list
                    sourcePicker
                } else {
                    empty
                }
                if let e = sleep.loadError {
                    Text(e).font(Typo.caption).foregroundStyle(Palette.now)
                }
                Text("Сон читается из Apple Health: туда его пишут Mi Band (через Mi Fitness), WHOOP и iPhone. Данные остаются на телефоне.")
                    .font(Typo.caption).foregroundStyle(Palette.text2)
            }
            .padding(.horizontal, Space.screen)
            .padding(.vertical, Space.m)
        }
        .screenBackground()
        .navigationTitle("Сон")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button { showManual = true } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Добавить ночь вручную")
                    .accessibilityIdentifier("sleepAdd")
            }
        }
        .refreshable { await sleep.reload(healthEnabled: model.settings.healthKitEnabled) }
        .task { await sleep.reload(healthEnabled: model.settings.healthKitEnabled) }
        .sheet(isPresented: $showManual) { NavigationStack { ManualNightSheet() } }
        .sheet(item: $selected) { n in NavigationStack { NightDetailView(night: n) } }
    }

    // MARK: Тренды

    private var trends: some View {
        let t = sleep.trend(days: days)
        let nights = sleep.nights(lastDays: days).filter { !$0.inBedOnly && $0.asleep > 0 }.sorted { $0.id < $1.id }
        return Card {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack {
                    Text("Тренды").font(Typo.title).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                    Spacer(minLength: Space.xs)
                    Picker("Период", selection: $days) {
                        Text("7 дней").tag(7)
                        Text("30 дней").tag(30)
                    }
                    .pickerStyle(.segmented)
                    .fixedSize()
                    .accessibilityIdentifier("sleepPeriod")
                }
                if nights.isEmpty {
                    Text("За этот период ночей со сном нет.").font(Typo.caption).foregroundStyle(Palette.text2)
                } else {
                    Chart {
                        ForEach(nights) { n in
                            BarMark(x: .value("Ночь", SleepFormat.date(fromId: n.id) ?? Date(), unit: .day),
                                    y: .value("Часы", n.asleep / 3600))
                                .foregroundStyle(n.asleep >= 7 * 3600 ? Palette.focus : Palette.rest)
                                .cornerRadius(4)
                        }
                        RuleMark(y: .value("Цель", 8.0))
                            .lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                            .foregroundStyle(Palette.text2)
                    }
                    .chartYScale(domain: 0...max(10.0, (nights.map(\.asleep).max() ?? 0) / 3600 + 1))
                    .chartYAxis {
                        AxisMarks(values: [0.0, 4.0, 8.0]) { v in
                            AxisGridLine().foregroundStyle(Palette.hairline)
                            AxisValueLabel { Text("\(Int(v.as(Double.self) ?? 0)) ч") }
                        }
                    }
                    .chartXAxis {
                        AxisMarks(values: .stride(by: .day, count: days == 7 ? 1 : 7)) { _ in
                            AxisValueLabel(format: .dateTime.day(), centered: true)
                        }
                    }
                    .frame(height: 160)
                    .accessibilityLabel("График сна по ночам")
                }
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 110), spacing: Space.s)], spacing: Space.s) {
                    MetricTile(value: t.avgAsleep.map(SleepFormat.duration) ?? "—", label: "средний сон", color: Palette.focus)
                    MetricTile(value: t.avgBedtimeMinutesFrom18.map { SleepTrends.clock(fromMinutesSince18: $0) } ?? "—", label: "средний отбой", color: Palette.rest)
                    MetricTile(value: t.bedtimeSpreadMinutes.map { "±\(Int($0.rounded())) мин" } ?? "—", label: "разброс отбоя",
                               color: (t.bedtimeSpreadMinutes ?? 0) > 60 ? Palette.now : Palette.text)
                }
                Text("Ночей с данными: \(t.nights) из \(days)").font(Typo.caption).foregroundStyle(Palette.text2)
            }
        }
    }

    // MARK: Список

    private var list: some View {
        let shown = Array(sleep.nights.prefix(14))
        return VStack(alignment: .leading, spacing: Space.s) {
            SectionHeader(title: "Ночи")
            Card(padding: 0) {
                VStack(spacing: 0) {
                    ForEach(shown) { n in
                        Button { selected = n } label: { NightRow(night: n) }.buttonStyle(.plain)
                        if n.id != shown.last?.id { Divider().overlay(Palette.hairline).padding(.leading, Space.m) }
                    }
                }
            }
        }
    }

    @ViewBuilder private var sourcePicker: some View {
        if sleep.sources.count > 1 {
            @Bindable var sleep = sleep
            Card {
                VStack(alignment: .leading, spacing: Space.s) {
                    Text("Основной источник").font(Typo.headline).foregroundStyle(Palette.text)
                    Text("Если сон пишут несколько устройств, за ночь берётся одно, чтобы не считать сон дважды.")
                        .font(Typo.caption).foregroundStyle(Palette.text2)
                    Picker("Источник", selection: $sleep.preferredSource) {
                        Text("Автоматически").tag(String?.none)
                        ForEach(sleep.sources, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    .pickerStyle(.menu)
                    .frame(minHeight: Space.touch)
                }
            }
        }
    }

    // MARK: Пусто

    private var empty: some View {
        let hk = model.settings.healthKitEnabled
        return VStack(alignment: .leading, spacing: Space.m) {
            EmptyState(systemImage: "moon.stars",
                       title: hk ? "Ночей пока нет" : "Подключите сон",
                       message: hk
                       ? "В Apple Health нет сна за последний месяц — или доступ не выдан: «Здоровье» → профиль → Приложения → LIFE OS → «Сон». В Mi Fitness и WHOOP включите передачу сна в «Здоровье»."
                       : "Включите чтение Apple Health — туда пишут сон Mi Band, WHOOP и iPhone. Или вводите ночи вручную.")
            if HealthService.isAvailable && !hk {
                Button {
                    Task {
                        if let err = await HealthService.requestAccess() {
                            model.show(err)
                        } else {
                            model.updateSettings { $0.healthKitEnabled = true }
                            await sleep.reload(healthEnabled: true)
                            await model.syncHealth()
                        }
                    }
                } label: { Label("Подключить Apple Health", systemImage: "heart.fill") }
                    .buttonStyle(.primary)
                    .accessibilityIdentifier("sleepConnectHealth")
            }
            Button { showManual = true } label: { Label("Ввести ночь вручную", systemImage: "pencil") }
                .buttonStyle(.secondary)
                .accessibilityIdentifier("sleepManualEmpty")
        }
    }
}

/// Карточка ночи с кольцом (герой раздела).
struct LastNightCard: View {
    let night: SleepNight
    var isLatest = true

    var body: some View {
        Card(level: .hero, padding: Space.l) {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(alignment: .firstTextBaseline) {
                    Text(isLatest ? "Прошлая ночь" : SleepFormat.nightTitle(night.id))
                        .font(Typo.title).foregroundStyle(Palette.text)
                    Spacer(minLength: Space.xs)
                    Text(night.source).font(Typo.caption.weight(.semibold)).foregroundStyle(Palette.text2)
                        .padding(.horizontal, Space.s).padding(.vertical, Space.xxs)
                        .background(Palette.surface2, in: Capsule())
                }
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: Space.xl) { ring.frame(width: 150, height: 150); facts }
                    VStack(alignment: .leading, spacing: Space.l) { ring.frame(width: 170, height: 170).frame(maxWidth: .infinity); facts }
                }
                if let segs = StageBar.segments(for: night) {
                    StageBar(segments: segs)
                } else if night.inBedOnly {
                    Text("Только время в постели: устройство не записало сон и фазы.")
                        .font(Typo.caption).foregroundStyle(Palette.text2)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("sleepLastNight")
    }

    private var shownSeconds: TimeInterval { night.inBedOnly ? night.timeInBed : night.asleep }

    private var ring: some View {
        NightRing(progress: shownSeconds / SleepView.goal, tint: night.inBedOnly ? Palette.rest : Palette.focus) {
            VStack(spacing: 2) {
                Text(SleepFormat.duration(shownSeconds))
                    .font(Typo.metric).foregroundStyle(Palette.text)
                    .multilineTextAlignment(.center).lineLimit(2).minimumScaleFactor(0.6)
                Text(night.inBedOnly ? "в постели" : "сон").font(Typo.caption).foregroundStyle(Palette.text2)
            }
            .padding(Space.l)
        }
        .accessibilityElement(children: .combine)
    }

    private var facts: some View {
        VStack(alignment: .leading, spacing: Space.s) {
            fact("Отбой", SleepFormat.time(night.bedtime), Palette.rest)
            fact("Подъём", SleepFormat.time(night.wake), Palette.now)
            if let e = night.efficiency, !night.isManual { fact("Эффективность", SleepFormat.percent(e), Palette.text) }
            if let q = night.quality { fact("Качество", "\(q) из 10", Palette.text) }
        }
    }

    private func fact(_ title: String, _ value: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(title).font(Typo.caption).foregroundStyle(Palette.text2)
            Text(value).font(Typo.metric).foregroundStyle(color)
        }
        .accessibilityElement(children: .combine)
    }
}

struct NightRow: View {
    let night: SleepNight

    var body: some View {
        HStack(spacing: Space.s) {
            VStack(alignment: .leading, spacing: 2) {
                Text(SleepFormat.nightTitle(night.id)).font(Typo.body.weight(.medium)).foregroundStyle(Palette.text)
                Text("\(SleepFormat.time(night.bedtime)) – \(SleepFormat.time(night.wake)) · \(night.source)")
                    .font(Typo.caption).foregroundStyle(Palette.text2).lineLimit(1)
            }
            Spacer(minLength: Space.xs)
            Text(night.inBedOnly ? "—" : SleepFormat.duration(night.asleep))
                .font(Typo.body.weight(.semibold).monospacedDigit())
                .foregroundStyle(night.asleep >= 7 * 3600 ? Palette.focus : Palette.text)
            Image(systemName: "chevron.right").font(.footnote.weight(.semibold)).foregroundStyle(Palette.text2).accessibilityHidden(true)
        }
        .padding(.horizontal, Space.m)
        .padding(.vertical, Space.s)
        .frame(minHeight: Space.touch)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

/// Ручной ввод ночи. Часы сна также записываются в показатели дня (как ручной ввод в «Здоровье»).
struct ManualNightSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(SleepModel.self) private var sleep
    @Environment(\.dismiss) private var dismiss
    @State private var bedtime = ManualNightSheet.defaultTime(hour: 23, dayOffset: -1)
    @State private var wake = ManualNightSheet.defaultTime(hour: 7, dayOffset: 0)
    @State private var rate = false
    @State private var quality = 7.0
    @State private var error: String?

    var body: some View {
        Form {
            Section {
                DatePicker("Отбой", selection: $bedtime).formRow()
                DatePicker("Подъём", selection: $wake).formRow()
            } footer: {
                Text("Сон: \(SleepFormat.duration(max(0, wake.timeIntervalSince(bedtime))))")
            }
            Section {
                Toggle("Оценить качество", isOn: $rate).formRow()
                if rate {
                    VStack(alignment: .leading) {
                        Text("Качество: \(Int(quality)) из 10").monospacedDigit()
                        Slider(value: $quality, in: 1...10, step: 1).accessibilityValue("\(Int(quality)) из 10")
                    }
                    .formRow()
                }
            }
            if let error { Section { Text(error).foregroundStyle(Palette.danger).formRow() } }
        }
        .formStyle()
        .navigationTitle("Ночь вручную")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) { Button("Сохранить", action: save).accessibilityIdentifier("sleepSave") }
        }
    }

    private func save() {
        let length = wake.timeIntervalSince(bedtime)
        guard length > 0 else { error = "Подъём должен быть позже отбоя."; return }
        guard length <= 16 * 3600 else { error = "Ночь длиннее 16 часов — проверьте даты."; return }
        guard wake <= Date().addingTimeInterval(5 * 60) else { error = "Подъём не может быть в будущем."; return }
        do {
            let night = try sleep.saveManual(bedtime: bedtime, wake: wake, quality: rate ? Int(quality) : nil)
            model.saveManualHealth(date: night.id, values: [.sleepHours: (night.asleep / 3600 * 10).rounded() / 10])
            dismiss()
        } catch {
            self.error = "Не удалось сохранить ночь."
        }
    }

    static func defaultTime(hour: Int, dayOffset: Int) -> Date {
        let cal = Days.calendar
        let day = cal.date(byAdding: .day, value: dayOffset, to: cal.startOfDay(for: Date())) ?? Date()
        return min(cal.date(bySettingHour: hour, minute: 0, second: 0, of: day) ?? Date(), Date())
    }
}

/// Подробности ночи.
struct NightDetailView: View {
    @Environment(SleepModel.self) private var sleep
    @Environment(\.dismiss) private var dismiss
    let night: SleepNight
    @State private var confirmDelete = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                LastNightCard(night: night, isLatest: false)
                Card {
                    VStack(spacing: 0) {
                        row("Время в постели", SleepFormat.duration(night.timeInBed))
                        row("Сон", night.inBedOnly ? "нет данных" : SleepFormat.duration(night.asleep))
                        if let a = night.stages[.awake] { row("Пробуждения", SleepFormat.duration(a)) }
                        row("Источник", night.source)
                    }
                }
                if night.isManual {
                    Button(role: .destructive) { confirmDelete = true } label: { Label("Удалить ночь", systemImage: "trash") }
                        .buttonStyle(.secondary)
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.vertical, Space.m)
        }
        .screenBackground()
        .navigationTitle(SleepFormat.nightTitle(night.id))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Готово") { dismiss() } } }
        .confirmationDialog("Удалить эту ночь?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { try? sleep.deleteManual(id: night.id); dismiss() }
        }
    }

    private func row(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).foregroundStyle(Palette.text2)
            Spacer()
            Text(value).foregroundStyle(Palette.text).monospacedDigit()
        }
        .font(Typo.body)
        .frame(minHeight: Space.touch)
    }
}
