import SwiftUI
import LifeOSCore

struct PlanScreen: View {
    enum Segment: String, CaseIterable { case plan = "План дня", tasks = "Задачи", month = "Календарь" }
    @Environment(AppModel.self) private var model
    @State private var segment: Segment = .plan
    @State private var editing: TaskItem?

    var body: some View {
        VStack(spacing: 0) {
            Picker("Раздел", selection: $segment) {
                ForEach(Segment.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal, Space.screen)
            .padding(.vertical, Space.xs)
            .accessibilityIdentifier("planSegment")
            switch segment {
            case .plan: PlanDayView(editing: $editing)
            case .tasks: TasksListView(editing: $editing)
            case .month: MonthAgenda(editing: $editing)
            }
        }
        .screenBackground()
        .navigationTitle(segment == .plan ? "План" : segment.rawValue)
        .toolbar {
            if segment != .month {
            ToolbarItem(placement: .primaryAction) {
                Button { editing = TaskItem(title: "", date: model.today) } label: { Image(systemName: "plus") }
                    .accessibilityLabel("Новая задача")
                    .accessibilityIdentifier("addTask")
            }
            }
        }
        .sheet(item: $editing) { t in NavigationStack { TaskEditor(task: t) } }
    }
}

struct PlanDayView: View {
    @Environment(AppModel.self) private var model
    @Binding var editing: TaskItem?

    var body: some View {
        let plan = model.plan
        let adj = model.dayAdjust
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                if let alert = model.safetyAlert { SafetyBanner(alert: alert) }

                Card {
                    VStack(alignment: .leading, spacing: Space.s) {
                        Text(adj.minimum ? "Посильный минимум" : plan.mode.title).font(Typo.headline).foregroundStyle(Palette.text)
                        Text(adj.minimum ? "Сегодня важнее восстановиться: три главных дела и короткие версии привычек." : plan.mode.hint)
                            .font(Typo.body).foregroundStyle(Palette.text2).fixedSize(horizontal: false, vertical: true)
                        HStack(spacing: Space.s) {
                            MetricTile(value: hours(plan.plannedMin), label: "запланировано", color: Palette.focus)
                            MetricTile(value: hours(plan.capacityMin), label: "ёмкость дня")
                        }
                        Text("Построен от \(Days.hm(max(model.planFromMin, model.settings.dayStartMin))). Рабочий день \(Days.hm(model.settings.dayStartMin))–\(Days.hm(model.settings.dayEndMin)).")
                            .font(Typo.caption).foregroundStyle(Palette.text2)
                    }
                }

                WhyPlanCard(adjust: adj)

                if plan.blocks.isEmpty {
                    EmptyState(systemImage: "calendar.badge.plus", title: "План пуст",
                               message: "Добавьте задачи на сегодня. Задачи со временем начала встанут на своё место, остальные — вокруг них.",
                               actionTitle: "Добавить задачу") { editing = TaskItem(title: "", date: model.today) }
                } else {
                    PlanTimeline(blocks: plan.blocks, nowMin: model.nowMin)
                        .accessibilityIdentifier("planTimeline")
                }

                if !plan.overflow.isEmpty {
                    Card(tint: Palette.nowSoft) {
                        VStack(alignment: .leading, spacing: Space.s) {
                            Text("Не помещается сегодня: \(plan.overflow.count)").font(Typo.headline).foregroundStyle(Palette.text)
                            ForEach(plan.overflow) { t in
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("• \(t.title) (\(t.estimateMin) мин)").font(Typo.body).foregroundStyle(Palette.text)
                                    if let why = plan.why[t.id] {
                                        Text(why).font(Typo.caption).foregroundStyle(Palette.text2).padding(.leading, Space.s)
                                    }
                                }
                            }
                            Button("Перенести на завтра") { model.moveOverflowToTomorrow() }
                                .buttonStyle(SecondaryButtonStyle(color: Palette.now))
                                .accessibilityIdentifier("moveOverflow")
                        }
                    }
                }

                VStack(spacing: Space.s) {
                    Button { model.acceptPlan() } label: { Label("Принять план", systemImage: "checkmark.circle") }
                        .buttonStyle(.primary)
                        .disabled(plan.blocks.isEmpty)
                        .accessibilityIdentifier("acceptPlan")
                    Button { model.rebuildFromNow() } label: { Label("Перестроить от текущего времени", systemImage: "arrow.clockwise") }
                        .buttonStyle(.secondary)
                        .accessibilityIdentifier("rebuildPlan")
                }
                Text("«Принять план» сохраняет время начала задач и включает напоминания о них. Закреплённое время не меняется.")
                    .font(Typo.caption).foregroundStyle(Palette.text2)
            }
            .padding(.horizontal, Space.screen)
            .padding(.vertical, Space.m)
        }
    }

    func hours(_ m: Int) -> String { m >= 60 ? "\(m / 60) ч \(m % 60) мин" : "\(m) мин" }
}

/// «Почему план такой»: причины поправки, изменения за день, ограничения из памяти и пересчёт.
struct WhyPlanCard: View {
    @Environment(AppModel.self) private var model
    let adjust: DayAdjust

    var body: some View {
        let log = Array(model.data.planLog(model.today).suffix(6).reversed())
        let constraints = model.data.memories.filter { $0.category == "CONSTRAINT" }
        Card {
            VStack(alignment: .leading, spacing: Space.s) {
                Text("Почему план такой").font(Typo.headline).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                if adjust.reasons.isEmpty {
                    Text("Состояние в норме — обычный режим.").font(Typo.body).foregroundStyle(Palette.text2)
                }
                ForEach(adjust.reasons, id: \.self) { r in
                    Text("• " + r).font(Typo.body).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                }
                if !log.isEmpty {
                    Text("Изменения за день").font(Typo.caption.weight(.semibold)).foregroundStyle(Palette.text2).padding(.top, Space.xxs)
                    ForEach(log) { e in
                        Text("\(Self.time(e.at))  \(e.text)").font(Typo.caption).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                    }
                }
                if !constraints.isEmpty {
                    Text("Ваши ограничения").font(Typo.caption.weight(.semibold)).foregroundStyle(Palette.text2).padding(.top, Space.xxs)
                    ForEach(constraints) { m in
                        Text("• " + m.content).font(Typo.caption).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                    }
                }
                Button { model.syncDay() } label: { Label("Пересчитать день по состоянию и целям", systemImage: "arrow.triangle.2.circlepath") }
                    .buttonStyle(.secondary)
                    .accessibilityIdentifier("syncDay")
            }
        }
        .accessibilityIdentifier("whyPlan")
    }

    static func time(_ ms: Int64) -> String {
        let d = Date(timeIntervalSince1970: TimeInterval(ms) / 1000)
        return Days.hm(Days.nowMin(d))
    }
}

struct TasksListView: View {
    enum Filter: String, CaseIterable { case open = "Открытые", today = "Сегодня", tomorrow = "Завтра", noDate = "Без даты", done = "Готово" }
    @Environment(AppModel.self) private var model
    @Binding var editing: TaskItem?
    @State private var filter: Filter = .open

    var items: [TaskItem] {
        let all = model.data.tasks
        let tomorrow = Days.add(model.today, days: 1)
        let list: [TaskItem]
        switch filter {
        case .open: list = all.filter { !$0.done }
        case .today: list = all.filter { $0.date == model.today }
        case .tomorrow: list = all.filter { $0.date == tomorrow }
        case .noDate: list = all.filter { $0.date == nil && !$0.done }
        case .done: list = all.filter(\.done).sorted { ($0.completedAt ?? 0) > ($1.completedAt ?? 0) }
        }
        if filter == .done { return list }
        return list.sorted(by: Self.order)
    }

    private static func order(_ a: TaskItem, _ b: TaskItem) -> Bool {
        if a.done != b.done { return !a.done }
        let da: String = a.date ?? "9999", db: String = b.date ?? "9999"
        if da != db { return da < db }
        let sa: Int = a.startMin ?? 9999, sb: Int = b.startMin ?? 9999
        if sa != sb { return sa < sb }
        if a.priority != b.priority { return a.priority > b.priority }
        return a.id < b.id
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: Space.xs) {
                        ForEach(Filter.allCases, id: \.self) { f in
                            Chip(title: f.rawValue, selected: filter == f) { filter = f }
                                .accessibilityIdentifier("filter-\(f.rawValue)")
                        }
                    }
                }
                let list = items
                if list.isEmpty {
                    EmptyState(systemImage: "tray", title: emptyTitle, message: "Задачу можно добавить кнопкой «+» или голосом: «нужно позвонить клиенту».",
                               actionTitle: "Новая задача") { editing = TaskItem(title: "", date: filter == .noDate ? nil : filter == .tomorrow ? Days.add(model.today, days: 1) : model.today) }
                } else {
                    Card(padding: Space.xs) {
                        LazyVStack(spacing: 0) {
                            ForEach(list) { t in
                                TaskRow(task: t, showDate: true, goalTitle: model.goalTitle(t.goalId), onToggle: { model.toggle(t) }, onOpen: { editing = t })
                                if t.id != list.last?.id { Divider().overlay(Palette.hairline).padding(.leading, 56) }
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.vertical, Space.s)
        }
    }

    var emptyTitle: String {
        switch filter {
        case .open: "Открытых задач нет"
        case .today: "На сегодня задач нет"
        case .tomorrow: "На завтра задач нет"
        case .noDate: "Задач без даты нет"
        case .done: "Выполненных задач пока нет"
        }
    }
}

/// Редактор задачи: любая дата (DatePicker), закреплённое время начала, приоритет, нагрузка, длительность, цель.
struct TaskEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @AppStorage("wheel.custom") private var custom = ""
    @State var task: TaskItem
    @State private var hasDate = true
    @State private var date = Date()
    @State private var hasTime = false
    @State private var time = Date()
    @State private var confirmDelete = false
    @State private var loaded = false

    var isNew: Bool { task.id == 0 }

    var body: some View {
        Form {
            Section {
                TextField("Что нужно сделать", text: $task.title, axis: .vertical)
                    .font(Typo.headline)
                    .accessibilityIdentifier("taskTitle")
                TextField("Заметка", text: $task.notes, axis: .vertical).lineLimit(1...4)
                Picker("Сфера", selection: $task.lifeArea) {
                    Text("Авто").tag(nil as Int?)
                    ForEach(LifeArea.allCases) { a in
                        Text(a == .home && !custom.isEmpty ? custom : a.title).tag(Optional(a.id))
                    }
                }
                if isNew && task.title.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack {
                            ForEach(LifeArea.allCases) { a in
                                Button {
                                    task.lifeArea = a.id
                                    task.title = a == .home && !custom.isEmpty ? custom : a.sample
                                    task.estimateMin = a.minutes
                                } label: {
                                    Label(a == .home && !custom.isEmpty ? custom : a.sample, systemImage: a.symbol)
                                        .font(.footnote.weight(.medium))
                                        .padding(10).background(a.tint.opacity(0.13), in: Capsule())
                                }.buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .formRow()

            Section {
                Toggle("Дата", isOn: $hasDate.animation()).accessibilityIdentifier("taskHasDate")
                if hasDate {
                    DatePicker("День", selection: $date, displayedComponents: .date)
                        .environment(\.locale, Days.ru)
                        .accessibilityIdentifier("taskDate")
                    HStack(spacing: Space.xs) {
                        Chip(title: "Сегодня", selected: Days.string(date) == model.today) { date = Days.parse(model.today) ?? Date() }
                        Chip(title: "Завтра", selected: Days.string(date) == Days.add(model.today, days: 1)) { date = Days.parse(Days.add(model.today, days: 1)) ?? Date() }
                    }
                    Toggle("Закрепить время начала", isOn: $hasTime.animation()).accessibilityIdentifier("taskHasTime")
                    if hasTime {
                        DatePicker("Начало", selection: $time, displayedComponents: .hourAndMinute)
                            .environment(\.locale, Days.ru)
                            .accessibilityIdentifier("taskTime")
                    }
                }
            } footer: {
                Text(hasDate ? (hasTime ? "Задача встанет в план ровно на это время, остальные задачи обойдут её." : "Без времени план сам выберет место по приоритету и энергии.")
                     : "Задача без даты ждёт в списке «Без даты».")
            }
            .formRow()

            Section("Приоритет") {
                Picker("Приоритет", selection: $task.priority) {
                    Text("Низкий").tag(1); Text("Средний").tag(2); Text("Главная").tag(3)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("taskPriority")
            }
            .formRow()

            Section("Нагрузка") {
                Picker("Нагрузка", selection: $task.energy) {
                    Text("Лёгкая").tag(1); Text("Средняя").tag(2); Text("Тяжёлая").tag(3)
                }
                .pickerStyle(.segmented)
            }
            .formRow()

            Section("Длительность") {
                FlowLayout(spacing: Space.xs) {
                    ForEach([15, 30, 45, 60, 90, 120], id: \.self) { m in
                        Chip(title: m < 60 ? "\(m) мин" : m % 60 == 0 ? "\(m / 60) ч" : "1,5 ч", selected: task.estimateMin == m) { task.estimateMin = m }
                    }
                }
                Stepper("\(task.estimateMin) мин", value: $task.estimateMin, in: 5...600, step: 5)
            }
            .formRow()

            if !model.data.goals.filter({ !$0.archived }).isEmpty {
                Section("Цель") {
                    Picker("Цель", selection: $task.goalId) {
                        Text("Без цели").tag(Int64?.none)
                        ForEach(model.data.goals.filter { !$0.archived }) { g in Text(g.title).tag(Optional(g.id)) }
                    }
                }
                .formRow()
            }

            if !isNew {
                Section {
                    Toggle("Выполнено", isOn: $task.done)
                    Button("Удалить задачу", role: .destructive) { confirmDelete = true }
                        .accessibilityIdentifier("deleteTask")
                }
                .formRow()
            }
        }
        .formStyle()
        .navigationTitle(isNew ? "Новая задача" : "Задача")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Сохранить") { save() }
                    .disabled(task.title.trimmingCharacters(in: .whitespaces).isEmpty)
                    .accessibilityIdentifier("saveTask")
            }
        }
        .confirmationDialog("Удалить задачу «\(task.title)»?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { model.deleteTask(task); dismiss() }
        }
        .onAppear {
            guard !loaded else { return }
            loaded = true
            hasDate = task.date != nil
            date = task.date.flatMap(Days.parse) ?? (Days.parse(model.today) ?? Date())
            hasTime = task.fixed && task.startMin != nil
            let start = task.startMin ?? max(model.nowMin + 60 - model.nowMin % 30, model.settings.dayStartMin)
            time = Days.date(model.today, minutes: min(start, 23 * 60 + 30)) ?? Date()
        }
    }

    func save() {
        var t = task
        t.title = t.title.trimmingCharacters(in: .whitespacesAndNewlines)
        let newDate = hasDate ? Days.string(date) : nil
        if hasDate && hasTime {
            let c = Days.calendar.dateComponents([.hour, .minute], from: time)
            t.startMin = (c.hour ?? 0) * 60 + (c.minute ?? 0)
            t.fixed = true
        } else {
            if t.fixed || t.date != newDate { t.startMin = nil }
            t.fixed = false
        }
        t.date = newDate
        if t.done && t.completedAt == nil { t.completedAt = nowMillis() }
        if !t.done { t.completedAt = nil }
        model.save(t)
        dismiss()
    }
}
