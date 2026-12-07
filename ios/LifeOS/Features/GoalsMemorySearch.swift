import SwiftUI
import LifeOSCore

// MARK: - Цели

struct GoalsView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: Goal?
    @State private var showArchived = false
    @State private var showReview = false
    @State private var showImport = false

    var body: some View {
        let goals = model.data.goals.filter { $0.archived == showArchived }
        let pending = model.data.review.items.count
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(spacing: Space.xs) {
                    Chip(title: "Активные", selected: !showArchived) { showArchived = false }
                    Chip(title: "Архив", selected: showArchived) { showArchived = true }
                }
                if !showArchived {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        if pending > 0 {
                            Button { showReview = true } label: { Label("На проверке: \(pending)", systemImage: "checklist") }
                                .buttonStyle(.primary).accessibilityIdentifier("openReview")
                        }
                        Button {
                            model.addToReview(ReviewBatch(items: DayCycle.directionProposals()))
                            showReview = true
                        } label: { Label("Предложить по направлениям", systemImage: "sparkles") }
                            .buttonStyle(.secondary).accessibilityIdentifier("proposeDirections")
                        Button { showImport = true } label: { Label("Импорт из файла памяти", systemImage: "square.and.arrow.down") }
                            .buttonStyle(.secondary).accessibilityIdentifier("importMemory")
                    }
                }
                if goals.isEmpty {
                    EmptyState(systemImage: "flag", title: showArchived ? "Архив пуст" : "Целей пока нет",
                               message: "Цель задаёт направление: задачи можно привязать к ней, а ассистент учтёт её в советах.",
                               actionTitle: showArchived ? nil : "Поставить цель") { editing = Goal(title: "") }
                }
                ForEach(goals) { g in
                    GoalCard(goal: g) { editing = g }
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.vertical, Space.m)
        }
        .screenBackground()
        .navigationTitle("Цели")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { editing = Goal(title: "") } label: { Image(systemName: "plus") }.accessibilityLabel("Новая цель") } }
        .sheet(item: $editing) { g in NavigationStack { GoalEditor(goal: g) } }
        .sheet(isPresented: $showReview) { NavigationStack { ReviewView() } }
        .sheet(isPresented: $showImport) { NavigationStack { MemoryImportView { showReview = true } } }
    }
}

/// Карточка цели: показатель, недельные цели с прогрессом и ежедневные действия.
struct GoalCard: View {
    @Environment(AppModel.self) private var model
    let goal: Goal
    let open: () -> Void

    var body: some View {
        let g = goal
        Card {
            VStack(alignment: .leading, spacing: Space.xs) {
                Button(action: open) {
                    VStack(alignment: .leading, spacing: Space.xs) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(g.title).font(Typo.headline).foregroundStyle(Palette.text).multilineTextAlignment(.leading)
                            Spacer()
                            Text("\(g.progress)%").font(Typo.body.monospacedDigit().weight(.semibold)).foregroundStyle(Palette.now)
                        }
                        ProgressBar(value: Double(g.progress) / 100, color: Palette.now)
                        let linked = model.data.tasks.filter { $0.goalId == g.id }
                        Text([g.horizonTitle, g.targetDate.map { "до \(Days.short($0))" }, linked.isEmpty ? nil : "задач: \(linked.filter(\.done).count)/\(linked.count)"]
                            .compactMap { $0 }.joined(separator: ", "))
                            .font(Typo.caption).foregroundStyle(Palette.text2)
                        if let m = g.metric {
                            Text("\(m.name): \(Self.num(m.current)) из \(Self.num(m.target)) \(m.unit)")
                                .font(Typo.caption.weight(.medium)).foregroundStyle(Palette.text)
                        }
                    }
                }
                .buttonStyle(.plain)
                if !g.weekly.isEmpty {
                    Text("На этой неделе").font(Typo.caption.weight(.semibold)).foregroundStyle(Palette.text2).padding(.top, Space.xxs)
                    ForEach(g.weekly) { w in
                        let v = DayCycle.weekProgress(g, w, date: model.today, data: model.data)
                        HStack(spacing: Space.xs) {
                            VStack(alignment: .leading, spacing: 2) {
                                Text("\(w.title): \(Self.num(v)) / \(Self.num(w.target))").font(Typo.caption).foregroundStyle(Palette.text)
                                ProgressBar(value: w.target > 0 ? min(1, v / w.target) : 0, color: v >= w.target ? Palette.rest : Palette.focus)
                            }
                            if w.auto == .manual {
                                Button { model.weekIncrement(g, w) } label: { Image(systemName: "plus.circle") }
                                    .accessibilityLabel("Отметить: \(w.title)")
                                    .frame(minWidth: Space.touch, minHeight: Space.touch)
                            } else {
                                Text("авто").font(Typo.caption).foregroundStyle(Palette.text2)
                            }
                        }
                    }
                }
                if !g.daily.isEmpty {
                    Text("Каждый день").font(Typo.caption.weight(.semibold)).foregroundStyle(Palette.text2).padding(.top, Space.xxs)
                    ForEach(g.daily) { a in
                        Text("• \(a.title) — \(a.est) мин" + (a.min.isEmpty ? "" : "; минимум: \(a.min)") + (a.main ? " ★" : ""))
                            .font(Typo.caption).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
        }
    }

    static func num(_ v: Double?) -> String {
        guard let v else { return "—" }
        return v == v.rounded() ? String(Int(v)) : String(format: "%.1f", v)
    }
}

struct GoalEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var goal: Goal
    @State private var hasTarget = false
    @State private var target = Date()
    @State private var confirmDelete = false

    var body: some View {
        Form {
            Section {
                TextField("Цель", text: $goal.title, axis: .vertical).font(Typo.headline)
                TextField("Зачем и как пойму, что достиг", text: $goal.description, axis: .vertical).lineLimit(2...5)
            }.formRow()
            Section("Горизонт") {
                Picker("Горизонт", selection: $goal.horizon) {
                    ForEach(Goal.horizons, id: \.code) { Text($0.title).tag($0.code) }
                }
            }.formRow()
            Section("Прогресс: \(goal.progress)%") {
                Slider(value: Binding(get: { Double(goal.progress) }, set: { goal.progress = Int($0) }), in: 0...100, step: 5)
                    .accessibilityValue("\(goal.progress) процентов")
            }.formRow()
            Section("Измеримый показатель") {
                Toggle("Есть показатель", isOn: Binding(get: { goal.metric != nil },
                                                         set: { goal.metric = $0 ? (goal.metric ?? GoalMetric(name: "")) : nil }))
                if goal.metric != nil {
                    TextField("Что меряем (например, вес)", text: Binding(get: { goal.metric?.name ?? "" }, set: { goal.metric?.name = $0 }))
                    TextField("Единица (кг, раз, ₽)", text: Binding(get: { goal.metric?.unit ?? "" }, set: { goal.metric?.unit = $0 }))
                    numField("Сейчас", Binding(get: { goal.metric?.current }, set: { goal.metric?.current = $0 }))
                    numField("Цель", Binding(get: { goal.metric?.target }, set: { goal.metric?.target = $0 }))
                }
            }.formRow()
            Section {
                ForEach($goal.weekly) { $w in
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        TextField("Недельная цель", text: $w.title)
                        HStack {
                            Text("За неделю")
                            TextField("3", value: $w.target, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        }
                        Picker("Считать", selection: $w.auto) {
                            ForEach(WeeklyAuto.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                    }
                }
                .onDelete { goal.weekly.remove(atOffsets: $0) }
                Button("Добавить недельную цель") { goal.weekly.append(WeeklyTarget(id: newLocalId(), title: "", target: 3)) }
            } header: { Text("Недельные цели") } footer: { Text("«Вручную» — отмечаете плюсом или вечером. Остальное считается само.") }
            .formRow()
            Section {
                ForEach($goal.daily) { $a in
                    VStack(alignment: .leading, spacing: Space.xxs) {
                        TextField("Действие каждый день", text: $a.title)
                        Stepper("\(a.est) мин", value: $a.est, in: 5...240, step: 5)
                        TextField("Минимум в тяжёлый день (например, 10 минут)", text: $a.min)
                        Toggle("Главное действие", isOn: $a.main)
                    }
                }
                .onDelete { goal.daily.remove(atOffsets: $0) }
                Button("Добавить действие") { goal.daily.append(DailyAction(title: "")) }
            } header: { Text("Ежедневные действия") } footer: { Text("Каждый день попадают в план. В режиме минимума — короткая версия.") }
            .formRow()
            Section {
                Toggle("Личное (не отправлять ИИ)", isOn: $goal.sensitive)
            }.formRow()
            Section {
                Toggle("Срок", isOn: $hasTarget)
                if hasTarget { DatePicker("Дата", selection: $target, displayedComponents: .date).environment(\.locale, Days.ru) }
            }.formRow()
            if goal.id != 0 {
                Section {
                    Toggle("В архиве", isOn: $goal.archived)
                    Button("Удалить цель", role: .destructive) { confirmDelete = true }
                }.formRow()
            }
        }
        .formStyle()
        .navigationTitle(goal.id == 0 ? "Новая цель" : "Цель")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Сохранить") {
                    var g = goal
                    g.targetDate = hasTarget ? Days.string(target) : nil
                    g.weekly = g.weekly.filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
                    g.daily = g.daily.filter { !$0.title.trimmingCharacters(in: .whitespaces).isEmpty }
                    if let m = g.metric, m.name.trimmingCharacters(in: .whitespaces).isEmpty { g.metric = nil }
                    if var m = g.metric, m.current != nil, m.updatedAt == nil || model.data.goals.first(where: { $0.id == g.id })?.metric?.current != m.current {
                        m.updatedAt = nowMillis(); g.metric = m
                    }
                    model.saveGoal(g)
                    dismiss()
                }
                .disabled(goal.title.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .confirmationDialog("Удалить цель?", isPresented: $confirmDelete, titleVisibility: .visible) {
            Button("Удалить", role: .destructive) {
                let id = goal.id
                model.write("Цель удалена") { s in
                    try s.deleteGoal(id)
                    for var t in model.data.tasks where t.goalId == id { t.goalId = nil; try s.save(t) }
                }
                dismiss()
            }
        } message: { Text("Задачи останутся, связь с целью снимется.") }
        .onAppear {
            hasTarget = goal.targetDate != nil
            target = goal.targetDate.flatMap(Days.parse) ?? Date()
        }
    }

    func numField(_ title: String, _ value: Binding<Double?>) -> some View {
        HStack {
            Text(title)
            TextField("—", value: value, format: .number).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
        }
    }
}

// MARK: - Память

struct MemoryView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: MemoryItem?
    @State private var query = ""
    @State private var confirmDelete: MemoryItem?

    static func categoryTitle(_ c: String) -> String {
        switch c {
        case "PREFERENCE": "предпочтение"
        case "LESSON": "урок"
        case "GOAL": "цель"
        case "PERSON": "человек"
        case "HEALTH": "здоровье"
        case "PATTERN": "закономерность"
        default: "факт"
        }
    }

    static func sourceTitle(_ s: String) -> String {
        switch s {
        case "AI": "предложено ИИ"
        case "EVENING": "из вечернего отчёта"
        case "LOCAL": "локальный анализ"
        default: "добавлено вами"
        }
    }

    var items: [MemoryItem] {
        let q = query.trimmingCharacters(in: .whitespaces)
        return q.isEmpty ? model.data.memories : model.data.memories.filter { $0.content.localizedCaseInsensitiveContains(q) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                Text("Ассистент учитывает эти факты. Закреплённые — всегда, «личные» — только с разрешением на дневник.")
                    .font(Typo.caption).foregroundStyle(Palette.text2)
                if items.isEmpty {
                    EmptyState(systemImage: "brain", title: query.isEmpty ? "Память пуста" : "Ничего не найдено",
                               message: "Добавьте факт о себе или напишите ассистенту «запомни, что я лучше работаю утром».",
                               actionTitle: query.isEmpty ? "Добавить факт" : nil) { editing = MemoryItem(content: "") }
                }
                ForEach(items) { m in
                    Card {
                        VStack(alignment: .leading, spacing: Space.xs) {
                            HStack(spacing: Space.xxs) {
                                if m.pinned { Image(systemName: "pin.fill").foregroundStyle(Palette.now).accessibilityLabel("Закреплено") }
                                if m.sensitive { Image(systemName: "lock.fill").foregroundStyle(Palette.rest).accessibilityLabel("Личное") }
                                Text("\(Self.categoryTitle(m.category)), \(Self.sourceTitle(m.source))").font(Typo.caption).foregroundStyle(Palette.text2)
                            }
                            Text(m.content).font(Typo.body).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                            HStack(spacing: 0) {
                                Button(m.pinned ? "Открепить" : "Закрепить") { var x = m; x.pinned.toggle(); model.write { try $0.save(x) } }
                                    .frame(minHeight: Space.touch)
                                Spacer()
                                Button("Изменить") { editing = m }.frame(minHeight: Space.touch)
                                Spacer()
                                Button("Удалить", role: .destructive) { confirmDelete = m }.frame(minHeight: Space.touch)
                            }
                            .font(Typo.body.weight(.medium))
                        }
                    }
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.vertical, Space.m)
        }
        .screenBackground()
        .navigationTitle("Память")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Поиск в памяти")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { editing = MemoryItem(content: "") } label: { Image(systemName: "plus") }.accessibilityLabel("Новый факт") } }
        .sheet(item: $editing) { m in NavigationStack { MemoryEditor(item: m) } }
        .confirmationDialog("Удалить из памяти?", isPresented: Binding(get: { confirmDelete != nil }, set: { if !$0 { confirmDelete = nil } }), titleVisibility: .visible) {
            Button("Удалить", role: .destructive) { if let m = confirmDelete { model.write("Удалено") { try $0.deleteMemory(m.id) } } }
        }
    }
}

struct MemoryEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State var item: MemoryItem

    var body: some View {
        Form {
            Section { TextField("Факт о себе", text: $item.content, axis: .vertical).lineLimit(2...6) }.formRow()
            Section {
                Picker("Тип", selection: $item.category) {
                    ForEach(["FACT", "PREFERENCE", "LESSON", "GOAL", "PERSON", "HEALTH"], id: \.self) { Text(MemoryView.categoryTitle($0).capitalized).tag($0) }
                }
                Toggle("Личное", isOn: $item.sensitive)
                Toggle("Закрепить", isOn: $item.pinned)
            } footer: {
                Text("Личное не отправляется в облачный ИИ без разрешения на дневник. Закреплённое всегда попадает в контекст.")
            }.formRow()
        }
        .formStyle()
        .navigationTitle(item.id == 0 ? "Новый факт" : "Факт")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Отмена") { dismiss() } }
            ToolbarItem(placement: .confirmationAction) {
                Button("Сохранить") {
                    let m = item
                    model.write("Сохранено") { try $0.save(m) }
                    dismiss()
                }
                .disabled(item.content.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
    }
}

// MARK: - Поиск по истории

struct SearchView: View {
    @Environment(AppModel.self) private var model
    @State private var query = ""
    @State private var editing: TaskItem?

    var body: some View {
        let r = LifeLogic.search(model.data, query)
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                if query.trimmingCharacters(in: .whitespaces).count < 2 {
                    EmptyState(systemImage: "magnifyingglass", title: "Поиск по всей истории",
                               message: "Дневник, задачи, память и вечерние отчёты. Введите хотя бы две буквы.")
                } else if r.isEmpty {
                    EmptyState(systemImage: "questionmark.circle", title: "Ничего не найдено", message: "Попробуйте другое слово или его начало.")
                }
                if !r.journal.isEmpty {
                    section("Дневник: \(r.journal.count)") {
                        ForEach(r.journal.prefix(30)) { e in
                            Card { VStack(alignment: .leading, spacing: Space.xxs) {
                                Text(Days.pretty(e.date)).font(Typo.caption).foregroundStyle(Palette.text2)
                                Text(e.text).font(Typo.body).foregroundStyle(Palette.text).lineLimit(6)
                            } }
                        }
                    }
                }
                if !r.tasks.isEmpty {
                    section("Задачи: \(r.tasks.count)") {
                        Card(padding: Space.xs) {
                            VStack(spacing: 0) {
                                ForEach(r.tasks.prefix(30)) { t in
                                    TaskRow(task: t, showDate: true, onToggle: { model.toggle(t) }, onOpen: { editing = t })
                                }
                            }
                        }
                    }
                }
                if !r.memories.isEmpty {
                    section("Память: \(r.memories.count)") {
                        ForEach(r.memories) { m in Card { Text(m.content).font(Typo.body).foregroundStyle(Palette.text) } }
                    }
                }
                if !r.checkIns.isEmpty {
                    section("Опросы и отчёты: \(r.checkIns.count)") {
                        ForEach(r.checkIns.prefix(30), id: \.date) { c in
                            Card { VStack(alignment: .leading, spacing: Space.xxs) {
                                Text(Days.pretty(c.date)).font(Typo.caption).foregroundStyle(Palette.text2)
                                Text([c.morningIntention, c.wins, c.lessons, c.gratitude, c.tomorrowFocus].filter { !$0.isEmpty }.joined(separator: "\n"))
                                    .font(Typo.body).foregroundStyle(Palette.text)
                            } }
                        }
                    }
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.vertical, Space.m)
        }
        .screenBackground()
        .navigationTitle("Поиск")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "Слово или фраза")
        .sheet(item: $editing) { t in NavigationStack { TaskEditor(task: t) } }
    }

    func section<C: View>(_ title: String, @ViewBuilder _ content: () -> C) -> some View {
        VStack(alignment: .leading, spacing: Space.xs) {
            Text(title).font(Typo.headline).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
            content()
        }
    }
}
