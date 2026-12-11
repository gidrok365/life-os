import SwiftUI
import LifeOSCore

enum LifeArea: Int, CaseIterable, Identifiable {
    case work, money, sport, rest, people, learn, home, health
    var id: Int { rawValue }
    var title: String { ["Работа", "Финансы", "Спорт", "Отдых", "Близкие", "Развитие", "Дом", "Здоровье"][id] }
    var symbol: String {
        ["briefcase.fill", "wallet.pass.fill", "dumbbell.fill", "leaf.fill", "person.2.fill",
         "book.fill", "house.fill", "heart.fill"][id]
    }
    var tint: Color {
        let light: [UInt32] = [0x7763DD,0x178D81,0x3886ED,0x55A451,0xD85A89,0xD69225,0xA466C5,0xE56B52]
        let dark: [UInt32] = [0xAA98FF,0x56DBBD,0x72AFFF,0xA6D982,0xFF92B6,0xFFC668,0xD9A2F4,0xFF947F]
        return Color(light: light[id], dark: dark[id])
    }
    var sample: String {
        ["Фокус на проекте", "Сверить расходы", "Тренировка", "Прогулка", "Позвонить близким",
         "Чтение", "Уборка", "Растяжка"][id]
    }
    var minutes: Int { [45,10,45,30,15,20,20,10][id] }
    var defaultTarget: Int { [10,2,3,5,4,5,3,7][id] }
    static func forTask(_ task: TaskItem) -> Self {
        if let n = task.lifeArea, let a = Self(rawValue: n) { return a }
        let title = task.title.lowercased()
        let rules: [(LifeArea, [String])] = [
            (.money, ["бюджет", "оплат", "банк", "расход", "финанс", "счёт", "инвест", "налог"]),
            (.sport, ["зал", "трениров", "пробеж", "плаван", "йога", "фитнес"]),
            (.health, ["врач", "растяж", "анализы", "стоматолог", "здоров", "массаж"]),
            (.people, ["семь", "друз", "родител", "маме", "папе", "близк"]),
            (.learn, ["чтение", "язык", "урок", "книг", "английск", "курс", "учёб"]),
            (.home, ["дома", "уборк", "убрать", "продукт", "ремонт"]),
            (.rest, ["отдых", "отдох", "кино", "прогул", "медитац", "отпуск"])
        ]
        return rules.first { rule in rule.1.contains { title.contains($0) } }?.0 ?? .work
    }
}

struct LifeWheel: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reduce
    @AppStorage("wheel.targets") private var stored = ""
    @AppStorage("wheel.custom") private var custom = ""
    @State private var selected: LifeArea?
    @Binding var editing: TaskItem?
    private var targets: [Int] {
        let values = stored.split(separator: ",").compactMap { Int($0) }
        return values.count == 8 && values.allSatisfy { (1...99).contains($0) }
            ? values : LifeArea.allCases.map(\.defaultTarget)
    }
    private func label(_ area: LifeArea) -> String {
        area == .home && !custom.isEmpty ? custom : area.title
    }
    private var totals: [Int] {
        let from = Days.add(model.today, days: -6)
        var counts = Array(repeating: 0, count: 8)
        for t in model.data.tasks where t.done {
            let d = t.completedAt.map { Days.string(Date(timeIntervalSince1970: Double($0) / 1000)) } ?? t.date ?? ""
            if d >= from && d <= model.today { counts[LifeArea.forTask(t).id] += 1 }
        }
        return counts
    }
    var body: some View {
        let counts = totals
        let goals = targets
        let fractions = LifeArea.allCases.map { min(1.0, Double(counts[$0.id]) / Double(goals[$0.id])) }
        let score = Int((fractions.reduce(0,+) * 12.5).rounded())
        GeometryReader { geo in
            let side = min(geo.size.width, geo.size.height)
            ZStack {
                ForEach(LifeArea.allCases) { a in
                    sector(a, progress: fractions[a.id], side: side)
                }
                Button { selected = .work } label: {
                    VStack(spacing: 0) {
                        Text("\(score)%")
                            .font(.system(size: side * 0.084, weight: .semibold, design: .rounded))
                            .monospacedDigit().contentTransition(.numericText())
                        Text("7 дней").font(.caption2.weight(.medium)).foregroundStyle(Palette.text2)
                    }
                    .frame(width: side * 0.28, height: side * 0.28)
                    .background(Palette.surface, in: Circle())
                    .shadow(color: .black.opacity(0.06), radius: 8, y: 3)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Баланс за семь дней, \(score) процентов. Настроить цели")
                .accessibilityIdentifier("dayDial")
            }
            .frame(width: geo.size.width, height: geo.size.height)
        }
        .aspectRatio(1, contentMode: .fit)
        .frame(maxWidth: 384)
        .frame(maxWidth: .infinity)
        .animation(Motion.quick(reduce), value: score)
        .sheet(item: $selected) { a in
            NavigationStack { settings(a) }
                .presentationDetents([.medium, .large])
                .presentationDragIndicator(.visible)
        }
    }

    private func sector(_ area: LifeArea, progress: Double, side: CGFloat) -> some View {
        let angle = Double(area.id) * 45 - 90
        let rad = angle * Double.pi / 180
        return ZStack {
            ForEach(0..<8, id: \.self) { i in
                let diameter = side * (0.328 + CGFloat(i) * 0.043)
                let fill = min(1.0, max(0.0, progress * 8 - Double(i)))
                Circle().trim(from: 0, to: 0.109)
                    .stroke(area.tint.opacity(0.14 + fill * (0.62 + 0.03 * Double(i))),
                            style: StrokeStyle(lineWidth: side * 0.017, lineCap: .round))
                    .frame(width: diameter, height: diameter)
                    .rotationEffect(.degrees(angle - 19.62))
            }
            .allowsHitTesting(false)
            Button {
                if area == .money { model.courseSection = "finance"; model.tab = .course }
                else { selected = area }
            } label: {
                VStack(spacing: 3) {
                    Image(systemName: area.symbol).font(.system(size: 17, weight: .semibold)).foregroundStyle(area.tint)
                    Text(label(area)).font(.caption2.weight(.medium)).lineLimit(1).minimumScaleFactor(0.7)
                }
                .frame(width: side * 0.21, height: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(label(area)), \(Int(progress * 100)) процентов")
            .offset(x: side * 0.404 * CGFloat(cos(rad)), y: side * 0.412 * CGFloat(sin(rad)))
        }
    }

    private func settings(_ initial: LifeArea) -> some View {
        let area = selected ?? initial
        let counts = totals
        let target = Binding<Int>(get: { targets[area.id] }, set: { v in
            var values = targets
            values[area.id] = v
            stored = values.map { String($0) }.joined(separator: ",")
        })
        return List {
            Section {
                Picker("Сфера", selection: Binding(get: { area }, set: { selected = $0 })) {
                    ForEach(LifeArea.allCases) { a in Text(label(a)).tag(a) }
                }
                if area == .home {
                    TextField("Название восьмой сферы", text: $custom)
                        .onChange(of: custom) { _, value in custom = String(value.prefix(16)) }
                }
                Stepper("Цель на неделю · \(target.wrappedValue)", value: target, in: 1...99)
                Text("Выполнено за 7 дней · \(counts[area.id])").foregroundStyle(Palette.text2)
            } footer: {
                Text("Баланс — среднее выполнение восьми целей. Каждая даёт до 100%. Учитываются завершённые дела, суммы со счетов на оценку не влияют.")
            }
            Section {
                Button {
                    var item = TaskItem(title: area == .home && !custom.isEmpty ? "" : area.sample,
                                        date: model.today, estimateMin: area.minutes)
                    item.lifeArea = area.id
                    selected = nil
                    editing = item
                } label: { Label("Добавить дело", systemImage: "plus.circle.fill") }
                if area == .money {
                    Button("Счета и операции") { selected = nil; model.courseSection = "finance"; model.tab = .course }
                }
            }
        }
        .navigationTitle("Баланс").navigationBarTitleDisplayMode(.inline)
        .toolbar { Button("Готово") { selected = nil } }
    }
}

struct QuickEnergy: View {
    @Environment(AppModel.self) private var model
    @Binding var showMorning: Bool
    var body: some View {
        let selected = model.checkInToday?.energy
        Card(padding: Space.m) {
            VStack(spacing: 10) {
                HStack {
                    Text("Сколько сил?").font(Typo.headline)
                    Spacer()
                    Button("Подробнее") { showMorning = true }
                        .font(.subheadline.weight(.medium)).accessibilityIdentifier("startMorning")
                }
                HStack(spacing: 7) {
                    ForEach([1, 3, 5, 8, 10], id: \.self) { n in
                        level(n, active: selected == n)
                    }
                }
            }
        }
        .sensoryFeedback(.selection, trigger: selected)
    }

    func level(_ n: Int, active: Bool) -> some View {
        let colors = [1:LifeArea.health.tint, 3:LifeArea.learn.tint, 5:LifeArea.sport.tint, 8:LifeArea.rest.tint, 10:LifeArea.money.tint]
        let color = colors[n] ?? Palette.focus
        let count = [1,3,5,8,10].firstIndex(of: n)! + 1
        return Button {
            var c = model.checkInToday ?? CheckIn(date: model.today)
            c.energy = n
            model.saveMorning(c)
        } label: {
            HStack(alignment: .bottom, spacing: 2) {
                ForEach(1...5, id: \.self) { i in
                    Capsule().fill((active ? Color.white : color).opacity(i <= count ? 1 : 0.2))
                        .frame(width: 4, height: CGFloat(5 + i * 3))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(active ? color : color.opacity(0.11), in: RoundedRectangle(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Энергия \(n) из 10")
        .accessibilityAddTraits(active ? .isSelected : [])
    }
}

struct MonthAgenda: View {
    @Environment(AppModel.self) private var model
    @Binding var editing: TaskItem?
    @State private var day = Date()
    var body: some View {
        let key = Days.string(day)
        let tasks = model.data.tasks.filter { $0.date == key }.sorted { ($0.startMin ?? 1440) < ($1.startMin ?? 1440) }
        ScrollView {
            VStack(spacing: Space.m) {
                DatePicker("Дата", selection: $day, displayedComponents: .date)
                    .datePickerStyle(.graphical).environment(\.locale, Days.ru)
                    .padding(.horizontal, Space.xs)
                    .background(Palette.surface, in: RoundedRectangle(cornerRadius: Radius.card))
                HStack {
                    Text(Days.pretty(key)).font(Typo.headline)
                    Spacer()
                    Button { editing = TaskItem(title: "", date: key) } label: { Image(systemName: "plus.circle.fill").font(.title2) }
                        .accessibilityLabel("Добавить на выбранный день")
                }
                ForEach(tasks) { t in
                    Card(padding: Space.xs) {
                        TaskRow(task: t, goalTitle: model.goalTitle(t.goalId), onToggle: { model.toggle(t) }, onOpen: { editing = t })
                    }
                }
                if tasks.isEmpty { Text("На этот день дел нет").foregroundStyle(Palette.text2) }
            }.padding(.horizontal, Space.screen)
        }
    }
}
