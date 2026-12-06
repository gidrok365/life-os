import SwiftUI
import LifeOSCore

// MARK: - Цели

struct GoalsView: View {
    @Environment(AppModel.self) private var model
    @State private var editing: Goal?
    @State private var showArchived = false

    var body: some View {
        let goals = model.data.goals.filter { $0.archived == showArchived }
        ScrollView {
            VStack(alignment: .leading, spacing: Space.m) {
                HStack(spacing: Space.xs) {
                    Chip(title: "Активные", selected: !showArchived) { showArchived = false }
                    Chip(title: "Архив", selected: showArchived) { showArchived = true }
                }
                if goals.isEmpty {
                    EmptyState(systemImage: "flag", title: showArchived ? "Архив пуст" : "Целей пока нет",
                               message: "Цель задаёт направление: задачи можно привязать к ней, а ассистент учтёт её в советах.",
                               actionTitle: showArchived ? nil : "Поставить цель") { editing = Goal(title: "") }
                }
                ForEach(goals) { g in
                    Button { editing = g } label: {
                        Card {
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
                            }
                        }
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.vertical, Space.m)
        }
        .screenBackground()
        .navigationTitle("Цели")
        .toolbar { ToolbarItem(placement: .primaryAction) { Button { editing = Goal(title: "") } label: { Image(systemName: "plus") }.accessibilityLabel("Новая цель") } }
        .sheet(item: $editing) { g in NavigationStack { GoalEditor(goal: g) } }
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
                    model.write("Цель сохранена") { try $0.save(g) }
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
