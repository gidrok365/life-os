import SwiftUI
import Charts
import LifeOSCore

struct AnalyticsView: View {
    @Environment(AppModel.self) private var model
    @State private var range = 7

    struct Point: Identifiable {
        let id = UUID()
        let date: Date
        let series: String
        let value: Double
    }

    var from: String { Days.add(model.today, days: -(range - 1)) }
    var checkIns: [CheckIn] { model.data.checkIns.filter { $0.date >= from && $0.date <= model.today } }

    var wellbeing: [Point] {
        checkIns.flatMap { c -> [Point] in
            guard let d = Days.parse(c.date) else { return [] }
            return [("Настроение", c.mood), ("Энергия", c.energy), ("Стресс", c.stress)].compactMap { s, v in
                v.map { Point(date: d, series: s, value: Double($0)) }
            }
        }
    }

    var sleep: [Point] {
        let byDate = Dictionary(model.data.health.filter { $0.type == "SLEEP_HOURS" }.map { ($0.date, $0.value) }, uniquingKeysWith: { a, _ in a })
        var dates = Set(checkIns.compactMap { $0.sleepHours != nil ? $0.date : nil })
        dates.formUnion(byDate.keys.filter { $0 >= from && $0 <= model.today })
        return dates.sorted().compactMap { d in
            let v = model.data.checkIn(d)?.sleepHours ?? byDate[d]
            guard let v, let date = Days.parse(d) else { return nil }
            return Point(date: date, series: "Сон", value: v)
        }
    }

    var tasks: [Point] {
        let dated = model.data.tasks.filter { ($0.date ?? "") >= from && ($0.date ?? "") <= model.today }
        return Dictionary(grouping: dated, by: { $0.date! }).keys.sorted().flatMap { d -> [Point] in
            guard let date = Days.parse(d) else { return [] }
            let list = dated.filter { $0.date == d }
            return [Point(date: date, series: "Сделано", value: Double(list.filter(\.done).count)),
                    Point(date: date, series: "Не сделано", value: Double(list.filter { !$0.done }.count))]
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Space.l) {
                Picker("Период", selection: $range) {
                    Text("7 дней").tag(7); Text("30 дней").tag(30); Text("90 дней").tag(90)
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("analyticsRange")

                summaryTiles

                chartCard("Самочувствие", empty: wellbeing.isEmpty, emptyText: "Пройдите утренний опрос хотя бы два дня — появится линия настроения, энергии и стресса.") {
                    Chart(wellbeing) { p in
                        LineMark(x: .value("Дата", p.date, unit: .day), y: .value("Балл", p.value))
                            .foregroundStyle(by: .value("Показатель", p.series))
                            .interpolationMethod(.monotone)
                        PointMark(x: .value("Дата", p.date, unit: .day), y: .value("Балл", p.value))
                            .foregroundStyle(by: .value("Показатель", p.series))
                            .symbolSize(range > 30 ? 0 : 18)
                    }
                    .chartForegroundStyleScale(["Настроение": Palette.focus, "Энергия": Palette.rest, "Стресс": Palette.now])
                    .chartYScale(domain: 0...10)
                    .chartXAxis { axis }
                    .chartLegend(position: .bottom, alignment: .leading)
                    .frame(height: 200)
                }

                chartCard("Сон, часов", empty: sleep.isEmpty, emptyText: "Сон появится из утреннего опроса или Apple Health.") {
                    Chart(sleep) { p in
                        BarMark(x: .value("Дата", p.date, unit: .day), y: .value("Часы", p.value))
                            .foregroundStyle(p.value < 6.5 ? Palette.now : Palette.rest)
                            .cornerRadius(3)
                        RuleMark(y: .value("Норма", 7)).foregroundStyle(Palette.text2.opacity(0.5)).lineStyle(StrokeStyle(lineWidth: 1, dash: [4, 4]))
                    }
                    .chartXAxis { axis }
                    .frame(height: 160)
                }

                chartCard("Задачи", empty: tasks.isEmpty, emptyText: "Здесь будет видно, сколько задач с датой выполнено по дням.") {
                    Chart(tasks) { p in
                        BarMark(x: .value("Дата", p.date, unit: .day), y: .value("Задачи", p.value))
                            .foregroundStyle(by: .value("Статус", p.series))
                    }
                    .chartForegroundStyleScale(["Сделано": Palette.focus, "Не сделано": Palette.surface2])
                    .chartXAxis { axis }
                    .chartLegend(position: .bottom, alignment: .leading)
                    .frame(height: 160)
                }

                VStack(alignment: .leading, spacing: Space.s) {
                    SectionHeader(title: "Закономерности")
                    let pats = model.patterns
                    if pats.isEmpty {
                        EmptyState(systemImage: "point.3.connected.trianglepath.dotted", title: "Нужна неделя данных",
                                   message: "Закономерности считаются по вашей истории (корреляция Пирсона): нужно хотя бы 7 дней опросов.")
                    }
                    ForEach(pats, id: \.self) { p in
                        Card { Text(p).font(Typo.body).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true) }
                    }
                }

                VStack(alignment: .leading, spacing: Space.s) {
                    SectionHeader(title: "Сводки", actionTitle: "Эта неделя") {
                        let (s, _) = LifeLogic.summary(period: "WEEK", start: Days.weekStart(model.today), data: model.data, recoveryEnabled: model.settings.recoveryEnabled)
                        model.write("Сводка обновлена") { try $0.save(s) }
                    }
                    if model.data.summaries.isEmpty {
                        EmptyState(systemImage: "doc.text", title: "Сводок пока нет",
                                   message: "Недельная сводка появляется в понедельник, месячная — 1-го числа. Сводку за текущую неделю можно собрать сейчас.")
                    }
                    ForEach(model.data.summaries.prefix(8)) { s in
                        Card {
                            VStack(alignment: .leading, spacing: Space.xxs) {
                                Text(s.period == "WEEK" ? "Неделя" : "Месяц").font(Typo.caption).foregroundStyle(Palette.text2)
                                Text(s.text).font(Typo.body).foregroundStyle(Palette.text).fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                }
            }
            .padding(.horizontal, Space.screen)
            .padding(.vertical, Space.m)
        }
        .screenBackground()
        .navigationTitle("Аналитика")
    }

    var summaryTiles: some View {
        let moods = checkIns.compactMap(\.mood)
        let sleeps = sleep.map(\.value)
        let dated = model.data.tasks.filter { ($0.date ?? "") >= from && ($0.date ?? "") <= model.today }
        func avg(_ v: [Double]) -> String { v.isEmpty ? "—" : Fmt.f1(v.reduce(0, +) / Double(v.count)) }
        return ViewThatFits(in: .horizontal) {
            HStack(spacing: Space.s) { tiles(avg(moods.map(Double.init)), avg(sleeps), dated) }
            VStack(spacing: Space.s) { tiles(avg(moods.map(Double.init)), avg(sleeps), dated) }
        }
    }

    @ViewBuilder func tiles(_ mood: String, _ sleep: String, _ dated: [TaskItem]) -> some View {
        MetricTile(value: mood, label: "среднее настроение", color: Palette.focus)
        MetricTile(value: sleep, label: "сон, ч в среднем", color: Palette.rest)
        MetricTile(value: dated.isEmpty ? "—" : "\(dated.filter(\.done).count * 100 / dated.count)%", label: "задач выполнено", color: Palette.now)
    }

    var axis: some AxisContent {
        AxisMarks(values: .stride(by: .day, count: range == 7 ? 1 : range == 30 ? 7 : 21)) { _ in
            AxisGridLine().foregroundStyle(Palette.hairline)
            AxisValueLabel(format: .dateTime.day().month(.defaultDigits).locale(Days.ru))
        }
    }

    func chartCard<C: View>(_ title: String, empty: Bool, emptyText: String, @ViewBuilder _ chart: () -> C) -> some View {
        Card {
            VStack(alignment: .leading, spacing: Space.s) {
                Text(title).font(Typo.headline).foregroundStyle(Palette.text).accessibilityAddTraits(.isHeader)
                if empty {
                    Text(emptyText).font(Typo.body).foregroundStyle(Palette.text2).fixedSize(horizontal: false, vertical: true)
                } else {
                    chart()
                }
            }
        }
    }
}
